# Tasks

- [x] Add the bounded SQL read and contract with eligibility tests.
- [x] Connect the Customer and validate cursor responses.
- [x] Preserve search results, cart review and global ordering.
- [x] Complete migration and browser qualification.
- [x] Remove the pre-search Store cap and use shared Catalogue ranking in both public text searches.
- [x] Verify the matching offer in Store 101, Arabic and alias ranking, 24-result pages, out-of-stock filtering, withdrawal of consent and direct access.

## Evidence

- PostgreSQL migration verification passed 288 checks, including page parity and unpublished Store isolation.
- Focused HTTP and Chrome qualification passed 97 checks. The signed-in Customer navigated pages, searched for a later offer, added it, reloaded, and checked the restored cart and price ordering.
- OpenAPI validation, `check:live` and `check:fast` passed.
- Global sorting and restoration of missing cart offers still fetch the full catalogue. Store text search remains unpaged, while Marketplace text search returns up to 24 entries.

## Marketplace text search evidence

- Use a decorative Store initial when no verified Store logo is available.
  Category illustrations remain in the category picker. Real Store logo and
  optional cover publishing remain to be implemented under #58.

- Keep the current results visible while loading another page or recovering from
  a failed page read. Chrome verifies the accessible error, retry, previous page,
  superseded search responses and product navigation.
- Show the catalogue-owned image for each visible marketplace product result.
  Group metadata reads by Store with bounded concurrency, and preserve a
  placeholder when an image is unavailable. Chrome verifies the image and
  navigation with controlled catalogue responses.

- The legacy Marketplace projection failed to find a matching offer beyond the first 100 consenting Stores. An isolated PostgreSQL upgrade to v315 passed `marketplace_text_search.sql`, `marketplace_barcode_discovery.sql` and `marketplace_consent.sql` on a fresh database.
- `BTHWANI_BROWSER_CHANNEL=chrome node tests/journeys/offer-search/marketplace-browser.cjs --live` passed on an isolated local Customer profile. The browser read the actual API and database, showed the seller in Store 101, opened the exact item, then restored the search when returning to the browse route. The live fixture uses the SQL verification data with the last Store's market consent restored after the withdrawal assertion.
- Scoped Go tests and `pnpm run check:live` passed. No HTTP schema or product database state needs to change when an older API is rolled back. Large production-catalogue performance remains to be measured before release.
