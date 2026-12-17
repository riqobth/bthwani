# Register and manage Store branches

Owners: [Store and Geography #54](https://github.com/riqobth/bthwani/issues/54) and [Inventory #24](https://github.com/riqobth/bthwani/issues/24). Store owns branch identity; Geography owns active areas. A registered branch is not an independent Store, stock balance, available checkout location, or published address.

## User scenarios

- A Merchant opens one owned Store and creates a private branch in a canonical active service area with a name and address. The directory can be enabled or stopped independently from Store publication; duplicate physical addresses in one area cannot be registered twice within the Store.
- A lost save reply leaves a retry for the same UUID and revision. Refresh recovers the stored branch rather than duplicating it. A stale different edit cannot overwrite successful updates.
- An Operator stops the branch's city or area. The branch remains in the Merchant's directory, but its geography is inactive. A Merchant can stop it even then, and cannot turn it back on until the area returns.

## Acceptance

- No implicit branch is inferred from an old free-text Store address, and no existing order, stock, coverage setting or public projection changes.
- Each read and write rechecks the linked active Merchant, Store ownership, and non-revoked grant. Branch addresses are not public.
- Chrome exercises a real authenticated registration, unknown response, exact retry, and recovery after page reload. The isolated runtime proves geography, revision, privacy, duplicate-site, and history invariants.
