# Prepacked bundle assembly

[Issue 24](https://github.com/riqobth/bthwani/issues/24) and [owner decision 37](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md).

A Store owner can record assembly of a saved recipe into a separate existing offer's physical stock. The owner selects the output offer and number of bundles. One output stock unit consumes the recipe quantities once. The output stock identity must differ from every input stock identity.

The first scope supports central, untracked input quantities. Tracked lots and branch stock require explicit allocation and remain unavailable for assembly in this scope. Existing tracked balances and held reservations are preserved. The operation records linked inventory movements and a durable receipt, and retries never consume or produce stock twice.

The output offer's existing price remains unchanged. Assembly does not create a sale or financial entry.
