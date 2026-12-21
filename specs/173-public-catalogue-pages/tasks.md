# Tasks

- [x] Add the bounded SQL read and contract with eligibility tests.
- [x] Connect the Customer and validate cursor responses.
- [x] Preserve search results, cart review and global ordering.
- [x] Complete migration and browser qualification.

## Evidence

- PostgreSQL migration verification passed 288 checks, including page parity and unpublished Store isolation.
- Focused HTTP and Chrome qualification passed 97 checks. The signed-in Customer navigated pages, searched for a later offer, added it, reloaded, and checked the restored cart and price ordering.
- OpenAPI validation, `check:live` and `check:fast` passed.
- Global sorting and restoration of missing cart offers still fetch the full catalogue. Image metadata and text search remain unpaged.
