# Consistency and risk analysis

The request is independent of parcel delivery and Store checkout. Policy revisions are immutable, and a new request is bound to the active revision under a policy lock. A later policy change never rewrites a submitted request. Quotes bind the latest required private documents and a specific request revision. A document replacement invalidates the quote. The accepted quote remains durable and cannot be edited.

Customer and Operator document reads use distinct authorization paths. A linked Operator using the Customer route receives only their own documents. The SQL functions are the only runtime write paths and private tables grant no runtime access. Existing requests can be cancelled before acceptance. No cancellation rules or financial consequences are inferred for accepted commitments.

The isolated PostgreSQL run applied migration 273 and passed the scoped fixture. A
fresh-context review identified a browser write origin gap, malformed text,
stale quote consent, unknown-write recovery, unbounded policy reads and upload
abuse. The replacement guards ambient-cookie writes, binds consent to the
reviewed revision, preserves scoped fingerprints for recovery, bounds policy
pages and limits uploads under the customer lock. Read projections use one
PostgreSQL statement snapshot.

The complete migration qualification passed 577 checks in 375 seconds.
The focused Web journey passed 34 checks in 42.935 seconds, including real
Customer and Operator recovery. The local Postman collection passed 30
requests and 120 assertions across all 15 enterprise operations. Focused Go,
client, type and lint checks passed. Synthetic data and local services were
used throughout. Native interaction and provider or production activation
remain unverified.

The scoped TypeScript mutation sample used seed 1. Service checkpoint tests
caught 19 of 20 edits. The surviving edit changes a TypeScript-only union
member and is erased at runtime. This sample does not cover SQL or concurrency.
