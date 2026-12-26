# Tasks

- [x] Add scoped SQL metadata reads and visibility checks for image content.
- [x] Connect visible Customer offers and validate the response scope.
- [x] Verify migration, HTTP and browser behavior.

- [x] Connect private image maintenance to Merchant offer editing and catalogue selection.
- [x] Enforce Store scope, rights and digest comparison in the owning database functions.
- [x] Verify the new Merchant upload and Customer readback in the rendered Web journey.

## Evidence

PostgreSQL migration verification passed 290 checks. Focused HTTP and Chrome qualification passed 99 checks with synthetic images on the first and later pages. Customer Web export, OpenAPI validation, `check:live` and `check:fast` passed.

The final private variant migration passed the isolated qualification (681 checks),
including denial of Operator writes to private variants and revocation of the
legacy writer from the runtime role.
`tests/journeys/storefront/merchant-browser.cjs` passed the rendered Merchant
upload and public image readback against the synthetic local profile; it restored
the original demo image. SQL scope and Go handler tests passed.
