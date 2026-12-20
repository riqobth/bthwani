# Plan

Use the Catalog SQL owner to join the Store-scoped GTIN index to published offers and current inventory. Return the existing public projection without exposing GTIN assignments. Reuse the existing pickup eligibility calculation. Route complete valid queries through the new read; retain existing search for other queries. Add SQL and HTTP tests, regenerate sqlc, and verify a disposable migration upgrade.
