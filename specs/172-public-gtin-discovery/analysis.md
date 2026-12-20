# Analysis

The owner GTIN table is private and uniquely indexed by Store and code. Public catalogue eligibility depends on Store publication, offer availability and central or eligible branch stock. The public read must enforce those conditions in SQL as well as the HTTP Store check. Exact GTIN queries must not bypass them. No write, migration of existing data, or contract change is required. Text search remains a separate path. The new read must match both existing public stock modes.
